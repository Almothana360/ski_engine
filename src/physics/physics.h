#ifndef SKI_PHYSICS_H
#define SKI_PHYSICS_H

#include "raylib.h"
#include "core/handles.h"
#include "render/assets.h"
#include "render/terrain.h"
#include "world/entity.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SKI_PHYSICS_MAX_BODIES  4096
#define SKI_PHYSICS_MAX_EVENTS  2048

// Opaque C++17 Jolt Physics backend handle
typedef struct SkiPhysicsWorld SkiPhysicsWorld;

typedef enum SkiBodyShape {
    SKI_SHAPE_BOX = 0,     // half_extents (hx, hy, hz)
    SKI_SHAPE_SPHERE,      // radius
    SKI_SHAPE_CAPSULE,     // radius, height (total height including rounded caps)
    SKI_SHAPE_STATIC_MESH  // triangle mesh extracted from entity's SkiModelAsset (forced static)
} SkiBodyShape;

typedef enum SkiBodyMotion {
    SKI_BODY_STATIC = 0,   // Immovable world geometry (walls, pillars, static meshes)
    SKI_BODY_KINEMATIC,    // Script/velocity-driven body (player, steering enemies, projectiles)
    SKI_BODY_DYNAMIC,      // Full rigid-body simulation (gravity, impulses, knockback crates)
    SKI_BODY_TRIGGER       // Kinematic sensor: emits trigger enter/exit events with no push-out
} SkiBodyMotion;

// Named object layers mapped 1:1 to Jolt ObjectLayers (use SKI_LAYER_BIT for raycast/overlap masks)
typedef enum SkiPhysicsLayer {
    SKI_LAYER_DEFAULT = 0,
    SKI_LAYER_TERRAIN,
    SKI_LAYER_PLAYER,
    SKI_LAYER_ENEMY,
    SKI_LAYER_PROJECTILE,
    SKI_LAYER_PICKUP,
    SKI_LAYER_PROP,
    SKI_LAYER_TRIGGER,
    SKI_LAYER_COUNT
} SkiPhysicsLayer;

#define SKI_LAYER_BIT(layer)   (1u << (uint32_t)(layer))
#define SKI_LAYER_MASK_ALL     0xFFFFFFFFu

typedef struct SkiBodyDesc {
    SkiBodyShape shape;
    SkiBodyMotion motion;
    SkiPhysicsLayer layer;

    // Shape dimensions
    Vector3 half_extents;   // SKI_SHAPE_BOX
    float radius;           // SKI_SHAPE_SPHERE / SKI_SHAPE_CAPSULE
    float height;           // SKI_SHAPE_CAPSULE (total height >= 2 * radius)
    Vector3 offset;         // Local offset relative to entity position (e.g. y = +0.9 for foot-pivoted models)

    // Physical properties
    float mass;             // <= 0 uses Jolt's density-computed mass (dynamic bodies only)
    float friction;         // 0.0 - 1.0 (default 0.5)
    float restitution;      // Bounciness 0.0 - 1.0 (default 0.0)
    float linear_damping;   // Air drag (default 0.05)
    float angular_damping;  // Spin drag (default 0.05)
    float gravity_factor;   // 0.0 disables gravity for floating units/projectiles (default 1.0)

    bool is_trigger;        // Forced true automatically when motion == SKI_BODY_TRIGGER
    bool lock_rotation;     // Prevents tipping over on X/Z (or full rotation lock for top-down units)
    bool allow_sleeping;    // Allow Jolt to sleep stationary bodies (default true)
    bool ccd;               // LinearCast continuous collision detection (dynamic bodies only)
} SkiBodyDesc;

typedef struct SkiPhysicsConfig {
    Vector3 gravity;        // Default: { 0.0f, -20.0f, 0.0f }
    int max_bodies;         // <= 0 uses SKI_PHYSICS_MAX_BODIES
    int collision_steps;    // Substeps per fixed tick (default 1)
    int worker_threads;     // <= 0 auto-detects (clamped sensibly for desktop/server)
} SkiPhysicsConfig;

typedef enum SkiPhysicsEventType {
    SKI_PHYS_EVENT_COLLISION_ENTER = 0,
    SKI_PHYS_EVENT_COLLISION_EXIT,
    SKI_PHYS_EVENT_TRIGGER_ENTER,
    SKI_PHYS_EVENT_TRIGGER_EXIT
} SkiPhysicsEventType;

typedef struct SkiPhysicsEvent {
    SkiPhysicsEventType type;
    SkiEntityId entity_a;
    SkiEntityId entity_b;
    SkiPhysicsLayer layer_a;
    SkiPhysicsLayer layer_b;
    Vector3 contact_point;
    Vector3 contact_normal;
} SkiPhysicsEvent;

typedef struct SkiRaycastHit {
    bool hit;
    SkiEntityId entity_id;  // SKI_INVALID_ENTITY if hit terrain or unattached static body
    SkiBodyId body_id;
    SkiPhysicsLayer layer;
    bool hit_terrain;
    float distance;
    Vector3 point;
    Vector3 normal;
} SkiRaycastHit;

// Snapshot struct used by Step 17's F3 Debug Overlay to draw Jolt collider wireframes
typedef struct SkiPhysicsDebugBody {
    SkiBodyId body_id;
    SkiEntityId entity_id;
    SkiBodyShape shape;
    SkiBodyMotion motion;
    SkiPhysicsLayer layer;
    bool is_trigger;
    bool is_active;
    Vector3 position;
    Quaternion rotation;
    Vector3 half_extents;
    float radius;
    float height;
} SkiPhysicsDebugBody;

typedef struct SkiPhysicsStats {
    int total_bodies;
    int active_bodies;
    int event_count;
    int dropped_events;
    bool has_terrain_body;
    float last_step_ms;
} SkiPhysicsStats;

// -----------------------------------------------------------------------------
// Default Descriptor Helpers (C99 & C++17 safe)
// -----------------------------------------------------------------------------
static inline SkiPhysicsConfig SkiPhysicsDefaultConfig(void) {
    SkiPhysicsConfig cfg;
    memset(&cfg, 0, sizeof(cfg));
    cfg.gravity         = (Vector3){ 0.0f, -20.0f, 0.0f };
    cfg.max_bodies      = SKI_PHYSICS_MAX_BODIES;
    cfg.collision_steps = 1;
    cfg.worker_threads  = 0;
    return cfg;
}

static inline SkiBodyDesc SkiBodyDefaultDesc(SkiBodyShape shape, SkiBodyMotion motion) {
    SkiBodyDesc d;
    memset(&d, 0, sizeof(d));
    d.shape           = shape;
    d.motion          = motion;
    d.layer           = (motion == SKI_BODY_TRIGGER) ? SKI_LAYER_TRIGGER : SKI_LAYER_DEFAULT;
    d.half_extents    = (Vector3){ 0.5f, 0.5f, 0.5f };
    d.radius          = 0.5f;
    d.height          = 1.8f;
    d.mass            = 0.0f;
    d.friction        = 0.5f;
    d.restitution     = 0.0f;
    d.linear_damping  = 0.05f;
    d.angular_damping = 0.05f;
    d.gravity_factor  = (motion == SKI_BODY_DYNAMIC) ? 1.0f : 0.0f;
    d.is_trigger      = (motion == SKI_BODY_TRIGGER);
    d.lock_rotation   = (motion == SKI_BODY_KINEMATIC || motion == SKI_BODY_TRIGGER);
    d.allow_sleeping  = true;
    d.ccd = false;
    return d;
}

// -----------------------------------------------------------------------------
// World Lifecycle & Configuration
// -----------------------------------------------------------------------------
SkiPhysicsWorld *SkiPhysicsCreate(SkiPhysicsConfig cfg);
void SkiPhysicsDestroy(SkiPhysicsWorld *world);

void SkiPhysicsSetGravity(SkiPhysicsWorld *world, Vector3 gravity);
Vector3 SkiPhysicsGetGravity(const SkiPhysicsWorld *world);

// Configures the symmetric layer-vs-layer collision matrix
void SkiPhysicsSetLayerCollision(SkiPhysicsWorld *world,
                                 SkiPhysicsLayer layer_a,
                                 SkiPhysicsLayer layer_b,
                                 bool can_collide);
bool SkiPhysicsCanLayersCollide(const SkiPhysicsWorld *world,
                                SkiPhysicsLayer layer_a,
                                SkiPhysicsLayer layer_b);
SkiPhysicsLayer SkiPhysicsLayerFromName(const char *name);
const char *SkiPhysicsLayerToName(SkiPhysicsLayer layer);

// -----------------------------------------------------------------------------
// Terrain & Scene Cleanup Integration
// -----------------------------------------------------------------------------
bool SkiPhysicsSyncTerrain(SkiPhysicsWorld *world, const SkiTerrain *terrain);
void SkiPhysicsClearTerrain(SkiPhysicsWorld *world);

// Clears all bodies + terrain + pending events (compatible with SkiSceneCleanupTargets.clear_physics)
void SkiPhysicsClearScene(void *world_ptr);

// Compatible with SkiEntityPool's SkiEntityDestroyCallback
void SkiPhysicsOnEntityDestroyed(SkiEntityId entity_id, SkiBodyId body_id, void *world_ptr);

// -----------------------------------------------------------------------------
// Body Creation, Removal & Entity Attachment
// -----------------------------------------------------------------------------
SkiBodyId SkiPhysicsAttachBody(SkiPhysicsWorld *world,
                               SkiEntityPool *entities,
                               const SkiAssetCache *assets,
                               SkiEntityId entity_id,
                               SkiBodyDesc desc);
bool SkiPhysicsDetachBody(SkiPhysicsWorld *world, SkiEntityPool *entities, SkiEntityId entity_id);
bool SkiPhysicsDestroyBody(SkiPhysicsWorld *world, SkiBodyId body_id);
bool SkiPhysicsIsBodyValid(const SkiPhysicsWorld *world, SkiBodyId body_id);

// -----------------------------------------------------------------------------
// Body Transform, Velocity & Force Controls
// -----------------------------------------------------------------------------
bool SkiPhysicsSetPosition(SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 pos, bool activate);
bool SkiPhysicsGetPosition(const SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 *out_pos);
bool SkiPhysicsSetRotation(SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 euler_deg, bool activate);
bool SkiPhysicsSetLinearVelocity(SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 vel);
bool SkiPhysicsGetLinearVelocity(const SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 *out_vel);
bool SkiPhysicsSetAngularVelocity(SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 ang_vel);
bool SkiPhysicsApplyImpulse(SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 impulse);
bool SkiPhysicsApplyForce(SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 force);
bool SkiPhysicsSetLayer(SkiPhysicsWorld *world, SkiBodyId body_id, SkiPhysicsLayer layer);
bool SkiPhysicsSetGravityFactor(SkiPhysicsWorld *world, SkiBodyId body_id, float factor);
bool SkiPhysicsSetCCD(SkiPhysicsWorld *world, SkiBodyId body_id, bool enabled);
bool SkiPhysicsGetCCD(const SkiPhysicsWorld *world, SkiBodyId body_id);

// -----------------------------------------------------------------------------
// Fixed-Timestep Simulation & Buffered Contact/Trigger Events
// -----------------------------------------------------------------------------
void SkiPhysicsStep(SkiPhysicsWorld *world, SkiEntityPool *entities, float fixed_dt);

const SkiPhysicsEvent *SkiPhysicsGetEvents(const SkiPhysicsWorld *world, int *out_count);
void SkiPhysicsClearEvents(SkiPhysicsWorld *world);

// -----------------------------------------------------------------------------
// Spatial Queries (Raycast & Sphere Overlap)
// -----------------------------------------------------------------------------
bool SkiPhysicsRaycast(const SkiPhysicsWorld *world,
                       Vector3 origin, Vector3 direction, float max_dist,
                       uint32_t layer_mask, SkiEntityId ignore_entity,
                       SkiRaycastHit *out_hit);

// Returns number of overlapping entities written into out_entities (up to max_results)
int SkiPhysicsOverlapSphere(const SkiPhysicsWorld *world,
                            Vector3 center, float radius,
                            uint32_t layer_mask, SkiEntityId ignore_entity,
                            SkiEntityId *out_entities, int max_results);

// -----------------------------------------------------------------------------
// Debug & Telemetry (consumed by Step 17 F3 Overlay)
// -----------------------------------------------------------------------------
int SkiPhysicsGetDebugBodies(const SkiPhysicsWorld *world,
                             SkiPhysicsDebugBody *out_buf, int max_count);
SkiPhysicsStats SkiPhysicsGetStats(const SkiPhysicsWorld *world);

#ifdef __cplusplus
}
#endif

#endif