// Jolt.h must always be included before any other Jolt header
#include <Jolt/Jolt.h>
#include <Jolt/RegisterTypes.h>
#include <Jolt/Core/Factory.h>
#include <Jolt/Core/TempAllocator.h>
#include <Jolt/Core/JobSystemThreadPool.h>
#include <Jolt/Physics/PhysicsSettings.h>
#include <Jolt/Physics/PhysicsSystem.h>
#include <Jolt/Physics/Collision/BroadPhase/BroadPhaseLayer.h>
#include <Jolt/Physics/Collision/ObjectLayer.h>
#include <Jolt/Physics/Collision/Shape/BoxShape.h>
#include <Jolt/Physics/Collision/Shape/SphereShape.h>
#include <Jolt/Physics/Collision/Shape/CapsuleShape.h>
#include <Jolt/Physics/Collision/Shape/MeshShape.h>
#include <Jolt/Physics/Collision/RayCast.h>
#include <Jolt/Physics/Collision/CastResult.h>
#include <Jolt/Physics/Collision/CollideShape.h>
#include <Jolt/Physics/Collision/CollisionCollectorImpl.h>
#include <Jolt/Physics/Collision/ContactListener.h>
#include <Jolt/Physics/Body/BodyCreationSettings.h>
#include <Jolt/Physics/Body/BodyLock.h>
#include <Jolt/Physics/Body/BodyInterface.h>

#include "physics/physics.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <cctype>
#include <memory>
#include <mutex>
#include <thread>
#include <unordered_map>
#include <vector>

namespace {

// -----------------------------------------------------------------------------
// Global Jolt runtime reference counting & diagnostics
// -----------------------------------------------------------------------------
std::mutex g_jolt_init_mutex;
int g_jolt_ref_count = 0;

void SkiJoltTraceImpl(const char *inFMT, ...) {
    va_list list;
    va_start(list, inFMT);
    char buffer[1024];
    vsnprintf(buffer, sizeof(buffer), inFMT, list);
    va_end(list);
    TraceLog(LOG_DEBUG, "JOLT: %s", buffer);
}

#ifdef JPH_ENABLE_ASSERTS
bool SkiJoltAssertFailedImpl(const char *inExpression, const char *inMessage,
                             const char *inFile, JPH::uint inLine) {
    TraceLog(LOG_ERROR, "JOLT ASSERT (%s:%u): %s %s",
             inFile ? inFile : "?",
             static_cast<unsigned int>(inLine),
             inExpression ? inExpression : "",
             inMessage ? inMessage : "");
    return true;
}
#endif

void AcquireJoltGlobal() {
    std::lock_guard<std::mutex> lock(g_jolt_init_mutex);
    if (g_jolt_ref_count == 0) {
        JPH::RegisterDefaultAllocator();
        JPH::Trace = SkiJoltTraceImpl;
        JPH_IF_ENABLE_ASSERTS(JPH::AssertFailed = SkiJoltAssertFailedImpl;)

        JPH::Factory::sInstance = new JPH::Factory();
        JPH::RegisterTypes();
    }
    g_jolt_ref_count++;
}

void ReleaseJoltGlobal() {
    std::lock_guard<std::mutex> lock(g_jolt_init_mutex);
    if (g_jolt_ref_count <= 0) return;
    g_jolt_ref_count--;
    if (g_jolt_ref_count == 0) {
        JPH::UnregisterTypes();
        delete JPH::Factory::sInstance;
        JPH::Factory::sInstance = nullptr;
    }
}

// -----------------------------------------------------------------------------
// Math & string helpers (zero raymath compound-literal C++ issues)
// -----------------------------------------------------------------------------
constexpr float kDegToRad = 3.14159265358979323846f / 180.0f;
constexpr float kRadToDeg = 180.0f / 3.14159265358979323846f;

inline JPH::Vec3 ToJoltVec(Vector3 v) {
    return JPH::Vec3(v.x, v.y, v.z);
}

inline JPH::RVec3 ToJoltRVec(Vector3 v) {
    return JPH::RVec3(static_cast<JPH::Real>(v.x),
                      static_cast<JPH::Real>(v.y),
                      static_cast<JPH::Real>(v.z));
}

inline Vector3 ToRayVec(JPH::Vec3Arg v) {
    return Vector3{ v.GetX(), v.GetY(), v.GetZ() };
}

inline Vector3 ToRayVecFromR(JPH::RVec3Arg v) {
    return Vector3{
        static_cast<float>(v.GetX()),
        static_cast<float>(v.GetY()),
        static_cast<float>(v.GetZ())
    };
}

inline Quaternion ToRayQuat(JPH::QuatArg q) {
    return Quaternion{ q.GetX(), q.GetY(), q.GetZ(), q.GetW() };
}

inline JPH::Quat EulerDegToJoltQuat(Vector3 deg) {
    return JPH::Quat::sEulerAngles(JPH::Vec3(deg.x * kDegToRad,
                                             deg.y * kDegToRad,
                                             deg.z * kDegToRad));
}

inline Vector3 JoltQuatToEulerDeg(JPH::QuatArg q) {
    JPH::Vec3 rad = q.GetEulerAngles();
    return Vector3{ rad.GetX() * kRadToDeg, rad.GetY() * kRadToDeg, rad.GetZ() * kRadToDeg };
}

inline Vector3 AddVec3(Vector3 a, Vector3 b) {
    return Vector3{ a.x + b.x, a.y + b.y, a.z + b.z };
}

inline Vector3 SubVec3(Vector3 a, Vector3 b) {
    return Vector3{ a.x - b.x, a.y - b.y, a.z - b.z };
}

inline float DistSqrVec3(Vector3 a, Vector3 b) {
    float dx = a.x - b.x;
    float dy = a.y - b.y;
    float dz = a.z - b.z;
    return dx * dx + dy * dy + dz * dz;
}

bool StrEqIgnoreCase(const char *a, const char *b) {
    if (!a || !b) return false;
    while (*a && *b) {
        if (std::tolower(static_cast<unsigned char>(*a)) !=
            std::tolower(static_cast<unsigned char>(*b))) {
            return false;
        }
        a++;
        b++;
    }
    return (*a == '\0' && *b == '\0');
}

inline bool IsValidLayer(SkiPhysicsLayer layer) {
    return static_cast<int>(layer) >= 0 && static_cast<int>(layer) < SKI_LAYER_COUNT;
}

inline uint64_t MakeBodyPairKey(JPH::BodyID a, JPH::BodyID b) {
    uint32_t ra = a.GetIndexAndSequenceNumber();
    uint32_t rb = b.GetIndexAndSequenceNumber();
    if (ra > rb) std::swap(ra, rb);
    return (static_cast<uint64_t>(ra) << 32) | static_cast<uint64_t>(rb);
}

// -----------------------------------------------------------------------------
// Broadphase & Object Layer Filters
// -----------------------------------------------------------------------------
namespace BroadPhaseLayers {
    static constexpr JPH::BroadPhaseLayer NON_MOVING(0);
    static constexpr JPH::BroadPhaseLayer MOVING(1);
    static constexpr JPH::uint NUM_LAYERS = 2;
}

class SkiBroadPhaseLayerInterface final : public JPH::BroadPhaseLayerInterface {
public:
    JPH::uint GetNumBroadPhaseLayers() const override {
        return BroadPhaseLayers::NUM_LAYERS;
    }

    JPH::BroadPhaseLayer GetBroadPhaseLayer(JPH::ObjectLayer inLayer) const override {
        if (inLayer == static_cast<JPH::ObjectLayer>(SKI_LAYER_TERRAIN)) {
            return BroadPhaseLayers::NON_MOVING;
        }
        return BroadPhaseLayers::MOVING;
    }

#if defined(JPH_EXTERNAL_PROFILE) || defined(JPH_PROFILE_ENABLED)
    const char *GetBroadPhaseLayerName(JPH::BroadPhaseLayer inLayer) const override {
        switch (static_cast<JPH::BroadPhaseLayer::Type>(inLayer)) {
            case 0:  return "NON_MOVING";
            case 1:  return "MOVING";
            default: return "INVALID";
        }
    }
#endif
};

class SkiObjectVsBroadPhaseLayerFilter final : public JPH::ObjectVsBroadPhaseLayerFilter {
public:
    bool ShouldCollide(JPH::ObjectLayer inLayer1, JPH::BroadPhaseLayer inLayer2) const override {
        if (inLayer1 == static_cast<JPH::ObjectLayer>(SKI_LAYER_TERRAIN)) {
            return inLayer2 == BroadPhaseLayers::MOVING;
        }
        return true;
    }
};

class SkiObjectLayerPairFilter final : public JPH::ObjectLayerPairFilter {
public:
    SkiObjectLayerPairFilter() {
        for (int a = 0; a < SKI_LAYER_COUNT; a++) {
            for (int b = 0; b < SKI_LAYER_COUNT; b++) {
                matrix[a][b] = true;
            }
        }

        // Terrain never needs to collide with terrain
        SetPair(SKI_LAYER_TERRAIN, SKI_LAYER_TERRAIN, false);

        // Pickups (XP gems, hearts) only interact with Player and Terrain by default
        for (int i = 0; i < SKI_LAYER_COUNT; i++) {
            SetPair(SKI_LAYER_PICKUP, static_cast<SkiPhysicsLayer>(i), false);
        }
        SetPair(SKI_LAYER_PICKUP, SKI_LAYER_PLAYER, true);
        SetPair(SKI_LAYER_PICKUP, SKI_LAYER_TERRAIN, true);

        // Projectiles don't collide with other projectiles by default
        SetPair(SKI_LAYER_PROJECTILE, SKI_LAYER_PROJECTILE, false);
    }

    void SetPair(SkiPhysicsLayer a, SkiPhysicsLayer b, bool collide) {
        if (!IsValidLayer(a) || !IsValidLayer(b)) return;
        matrix[a][b] = collide;
        matrix[b][a] = collide;
    }

    bool GetPair(SkiPhysicsLayer a, SkiPhysicsLayer b) const {
        if (!IsValidLayer(a) || !IsValidLayer(b)) return false;
        return matrix[a][b];
    }

    bool ShouldCollide(JPH::ObjectLayer inObject1, JPH::ObjectLayer inObject2) const override {
        if (inObject1 >= SKI_LAYER_COUNT || inObject2 >= SKI_LAYER_COUNT) return false;
        return matrix[inObject1][inObject2];
    }

private:
    bool matrix[SKI_LAYER_COUNT][SKI_LAYER_COUNT];
};

// Query-time layer mask & entity-ignore filters
class SkiMaskObjectLayerFilter final : public JPH::ObjectLayerFilter {
public:
    explicit SkiMaskObjectLayerFilter(uint32_t mask) : m_mask(mask) {}
    bool ShouldCollide(JPH::ObjectLayer inLayer) const override {
        if (inLayer >= SKI_LAYER_COUNT) return false;
        return (m_mask & SKI_LAYER_BIT(inLayer)) != 0u;
    }
private:
    uint32_t m_mask;
};

class SkiMaskBroadPhaseFilter final : public JPH::BroadPhaseLayerFilter {
public:
    explicit SkiMaskBroadPhaseFilter(uint32_t mask) : m_mask(mask) {}
    bool ShouldCollide(JPH::BroadPhaseLayer inLayer) const override {
        if (inLayer == BroadPhaseLayers::NON_MOVING) {
            return (m_mask & SKI_LAYER_BIT(SKI_LAYER_TERRAIN)) != 0u;
        }
        return (m_mask & ~SKI_LAYER_BIT(SKI_LAYER_TERRAIN)) != 0u;
    }
private:
    uint32_t m_mask;
};

class SkiIgnoreBodyFilter final : public JPH::BodyFilter {
public:
    explicit SkiIgnoreBodyFilter(JPH::BodyID ignore_id) : m_ignore_id(ignore_id) {}
    bool ShouldCollide(const JPH::BodyID &inBodyID) const override {
        return m_ignore_id.IsInvalid() || inBodyID != m_ignore_id;
    }
    bool ShouldCollideLocked(const JPH::Body &inBody) const override {
        return m_ignore_id.IsInvalid() || inBody.GetID() != m_ignore_id;
    }
private:
    JPH::BodyID m_ignore_id;
};

// -----------------------------------------------------------------------------
// Internal Bookkeeping Structs
// -----------------------------------------------------------------------------
struct BodySlot {
    bool occupied = false;
    uint16_t generation = 1;
    JPH::BodyID jolt_id;

    SkiEntityId entity_id = SKI_INVALID_ENTITY;
    SkiBodyShape shape = SKI_SHAPE_BOX;
    SkiBodyMotion motion = SKI_BODY_STATIC;
    SkiPhysicsLayer layer = SKI_LAYER_DEFAULT;

    Vector3 offset = { 0.0f, 0.0f, 0.0f };
    Vector3 half_extents = { 0.5f, 0.5f, 0.5f };
    float radius = 0.5f;
    float height = 1.8f;

    bool is_trigger = false;
    bool lock_rotation = false;
    bool ccd = false;

    Vector3 last_synced_entity_pos = { 0.0f, 0.0f, 0.0f };
    Vector3 last_synced_entity_rot = { 0.0f, 0.0f, 0.0f };
};

struct JoltBodyMeta {
    SkiBodyId ski_body_id = SKI_INVALID_BODY;
    SkiEntityId entity_id = SKI_INVALID_ENTITY;
    SkiPhysicsLayer layer = SKI_LAYER_DEFAULT;
    bool is_trigger = false;
    bool is_terrain = false;
};

struct ActiveContactPair {
    int subshape_count = 0;
    SkiEntityId entity_a = SKI_INVALID_ENTITY;
    SkiEntityId entity_b = SKI_INVALID_ENTITY;
    SkiPhysicsLayer layer_a = SKI_LAYER_DEFAULT;
    SkiPhysicsLayer layer_b = SKI_LAYER_DEFAULT;
    bool is_trigger = false;
};

// -----------------------------------------------------------------------------
// Contact Listener pushing thread-safe events into SkiPhysicsWorld
// -----------------------------------------------------------------------------
class SkiContactListener final : public JPH::ContactListener {
public:
    explicit SkiContactListener(SkiPhysicsWorld *owner) : m_owner(owner) {}

    JPH::ValidateResult OnContactValidate(const JPH::Body &, const JPH::Body &,
                                          JPH::RVec3Arg, const JPH::CollideShapeResult &) override {
        return JPH::ValidateResult::AcceptAllContactsForThisBodyPair;
    }

    void OnContactAdded(const JPH::Body &inBody1, const JPH::Body &inBody2,
                        const JPH::ContactManifold &inManifold,
                        JPH::ContactSettings &) override;

    void OnContactPersisted(const JPH::Body &, const JPH::Body &,
                            const JPH::ContactManifold &, JPH::ContactSettings &) override {}

    void OnContactRemoved(const JPH::SubShapeIDPair &inSubShapePair) override;

private:
    SkiPhysicsWorld *m_owner;
};

} // namespace

// -----------------------------------------------------------------------------
// Concrete SkiPhysicsWorld Definition
// -----------------------------------------------------------------------------
struct SkiPhysicsWorld {
    int max_bodies = SKI_PHYSICS_MAX_BODIES;
    int collision_steps = 1;

    std::unique_ptr<JPH::TempAllocatorImpl> temp_allocator;
    std::unique_ptr<JPH::JobSystemThreadPool> job_system;

    SkiBroadPhaseLayerInterface bp_layer_interface;
    SkiObjectVsBroadPhaseLayerFilter obj_vs_bp_filter;
    SkiObjectLayerPairFilter obj_pair_filter;
    JPH::PhysicsSystem physics_system;
    std::unique_ptr<SkiContactListener> contact_listener;

    // Generational pool of SkiBodyId slots
    std::vector<BodySlot> slots;
    std::vector<uint16_t> free_stack;
    int active_slot_count = 0;
    int highest_used_slot = -1;

    // Fast lookup from Jolt BodyID raw value -> Ski metadata (used by raycast, overlap, contacts)
    mutable std::mutex meta_mutex;
    std::unordered_map<uint32_t, JoltBodyMeta> jolt_meta_map;

    // Dedicated terrain static body
    JPH::BodyID terrain_body_id;
    bool has_terrain_body = false;

    // Buffered contact/trigger events (flushed by caller/Lua once per fixed tick)
    mutable std::mutex event_mutex;
    std::unordered_map<uint64_t, ActiveContactPair> active_pairs;
    SkiPhysicsEvent events[SKI_PHYSICS_MAX_EVENTS];
    int event_count = 0;
    int dropped_events = 0;

    float last_step_ms = 0.0f;
};

// -----------------------------------------------------------------------------
// SkiContactListener Methods (defined after SkiPhysicsWorld is complete)
// -----------------------------------------------------------------------------
namespace {

void PushEventLocked(SkiPhysicsWorld *w, const SkiPhysicsEvent &ev) {
    if (w->event_count < SKI_PHYSICS_MAX_EVENTS) {
        w->events[w->event_count++] = ev;
    } else {
        w->dropped_events++;
    }
}

bool LookupMeta(const SkiPhysicsWorld *w, JPH::BodyID id, JoltBodyMeta &out_meta) {
    std::lock_guard<std::mutex> lock(w->meta_mutex);
    auto it = w->jolt_meta_map.find(id.GetIndexAndSequenceNumber());
    if (it == w->jolt_meta_map.end()) return false;
    out_meta = it->second;
    return true;
}

void SkiContactListener::OnContactAdded(const JPH::Body &inBody1, const JPH::Body &inBody2,
                                        const JPH::ContactManifold &inManifold,
                                        JPH::ContactSettings &) {
    if (!m_owner) return;

    JoltBodyMeta m1, m2;
    bool ok1 = LookupMeta(m_owner, inBody1.GetID(), m1);
    bool ok2 = LookupMeta(m_owner, inBody2.GetID(), m2);
    if (!ok1 || !ok2) return;

    // Skip noise events where neither side is a tracked entity
    if (!SKI_HANDLE_VALID(m1.entity_id) && !SKI_HANDLE_VALID(m2.entity_id)) return;

    bool is_trigger = m1.is_trigger || m2.is_trigger || inBody1.IsSensor() || inBody2.IsSensor();
    uint64_t key = MakeBodyPairKey(inBody1.GetID(), inBody2.GetID());

    Vector3 contact_pt = { 0.0f, 0.0f, 0.0f };
    if (inManifold.mRelativeContactPointsOn1.size() > 0) {
        contact_pt = ToRayVecFromR(inManifold.GetWorldSpaceContactPointOn1(0));
    } else {
        contact_pt = ToRayVecFromR(inManifold.mBaseOffset);
    }
    Vector3 contact_nrm = ToRayVec(inManifold.mWorldSpaceNormal);

    std::lock_guard<std::mutex> lock(m_owner->event_mutex);
    auto &pair = m_owner->active_pairs[key];
    pair.subshape_count++;
    if (pair.subshape_count == 1) {
        pair.entity_a   = m1.entity_id;
        pair.entity_b   = m2.entity_id;
        pair.layer_a    = m1.layer;
        pair.layer_b    = m2.layer;
        pair.is_trigger = is_trigger;

        SkiPhysicsEvent ev{};
        ev.type           = is_trigger ? SKI_PHYS_EVENT_TRIGGER_ENTER : SKI_PHYS_EVENT_COLLISION_ENTER;
        ev.entity_a       = m1.entity_id;
        ev.entity_b       = m2.entity_id;
        ev.layer_a        = m1.layer;
        ev.layer_b        = m2.layer;
        ev.contact_point  = contact_pt;
        ev.contact_normal = contact_nrm;
        PushEventLocked(m_owner, ev);
    }
}

void SkiContactListener::OnContactRemoved(const JPH::SubShapeIDPair &inSubShapePair) {
    if (!m_owner) return;

    uint64_t key = MakeBodyPairKey(inSubShapePair.GetBody1ID(), inSubShapePair.GetBody2ID());

    std::lock_guard<std::mutex> lock(m_owner->event_mutex);
    auto it = m_owner->active_pairs.find(key);
    if (it == m_owner->active_pairs.end()) return;

    it->second.subshape_count--;
    if (it->second.subshape_count <= 0) {
        ActiveContactPair p = it->second;
        m_owner->active_pairs.erase(it);

        SkiPhysicsEvent ev{};
        ev.type     = p.is_trigger ? SKI_PHYS_EVENT_TRIGGER_EXIT : SKI_PHYS_EVENT_COLLISION_EXIT;
        ev.entity_a = p.entity_a;
        ev.entity_b = p.entity_b;
        ev.layer_a  = p.layer_a;
        ev.layer_b  = p.layer_b;
        PushEventLocked(m_owner, ev);
    }
}

// -----------------------------------------------------------------------------
// Internal Slot & Shape Builders
// -----------------------------------------------------------------------------
BodySlot *LookupSlot(SkiPhysicsWorld *w, SkiBodyId id) {
    if (!w || !SKI_HANDLE_VALID(id)) return nullptr;
    uint16_t idx = SkiHandleIndex(id.raw);
    uint16_t gen = SkiHandleGen(id.raw);
    if (idx >= w->slots.size()) return nullptr;
    BodySlot &s = w->slots[idx];
    if (!s.occupied || s.generation != gen) return nullptr;
    return &s;
}

const BodySlot *LookupSlotConst(const SkiPhysicsWorld *w, SkiBodyId id) {
    if (!w || !SKI_HANDLE_VALID(id)) return nullptr;
    uint16_t idx = SkiHandleIndex(id.raw);
    uint16_t gen = SkiHandleGen(id.raw);
    if (idx >= w->slots.size()) return nullptr;
    const BodySlot &s = w->slots[idx];
    if (!s.occupied || s.generation != gen) return nullptr;
    return &s;
}

JPH::BodyID FindJoltBodyForEntity(const SkiPhysicsWorld *w, SkiEntityId entity_id) {
    if (!w || !SKI_HANDLE_VALID(entity_id)) return JPH::BodyID();
    for (int i = 0; i <= w->highest_used_slot; i++) {
        const BodySlot &s = w->slots[i];
        if (s.occupied && SKI_HANDLE_EQ(s.entity_id, entity_id)) {
            return s.jolt_id;
        }
    }
    return JPH::BodyID();
}

JPH::RefConst<JPH::Shape> BuildStaticMeshShape(const SkiModelAsset *asset, Vector3 scale) {
    if (!asset || asset->model.meshCount <= 0) return nullptr;

    JPH::TriangleList triangles;
    Vector3 abs_scale{
        std::max(std::fabs(scale.x), 0.001f),
        std::max(std::fabs(scale.y), 0.001f),
        std::max(std::fabs(scale.z), 0.001f)
    };

    for (int m = 0; m < asset->model.meshCount; m++) {
        const Mesh &mesh = asset->model.meshes[m];
        if (!mesh.vertices || mesh.vertexCount < 3 || mesh.triangleCount <= 0) continue;

        for (int t = 0; t < mesh.triangleCount; t++) {
            int i0, i1, i2;
            if (mesh.indices) {
                i0 = mesh.indices[t * 3 + 0];
                i1 = mesh.indices[t * 3 + 1];
                i2 = mesh.indices[t * 3 + 2];
            } else {
                i0 = t * 3 + 0;
                i1 = t * 3 + 1;
                i2 = t * 3 + 2;
            }
            if (i0 >= mesh.vertexCount || i1 >= mesh.vertexCount || i2 >= mesh.vertexCount) continue;

            JPH::Float3 v0(mesh.vertices[i0 * 3 + 0] * abs_scale.x,
                           mesh.vertices[i0 * 3 + 1] * abs_scale.y,
                           mesh.vertices[i0 * 3 + 2] * abs_scale.z);
            JPH::Float3 v1(mesh.vertices[i1 * 3 + 0] * abs_scale.x,
                           mesh.vertices[i1 * 3 + 1] * abs_scale.y,
                           mesh.vertices[i1 * 3 + 2] * abs_scale.z);
            JPH::Float3 v2(mesh.vertices[i2 * 3 + 0] * abs_scale.x,
                           mesh.vertices[i2 * 3 + 1] * abs_scale.y,
                           mesh.vertices[i2 * 3 + 2] * abs_scale.z);

            // Skip degenerate triangles
            JPH::Vec3 e1 = JPH::Vec3(v1) - JPH::Vec3(v0);
            JPH::Vec3 e2 = JPH::Vec3(v2) - JPH::Vec3(v0);
            if (e1.Cross(e2).LengthSq() < 1e-10f) continue;

            triangles.emplace_back(v0, v1, v2);
        }
    }

    if (triangles.empty()) return nullptr;

    JPH::MeshShapeSettings settings(triangles);
    JPH::ShapeSettings::ShapeResult res = settings.Create();
    if (res.HasError()) {
        TraceLog(LOG_WARNING, "SKI PHYSICS: Static mesh shape build failed: %s", res.GetError().c_str());
        return nullptr;
    }
    return res.Get();
}

JPH::RefConst<JPH::Shape> BuildBodyShape(const SkiBodyDesc &desc,
                                         const SkiModelAsset *asset,
                                         Vector3 entity_scale) {
    switch (desc.shape) {
        case SKI_SHAPE_BOX: {
            float hx = std::max(desc.half_extents.x, 0.02f);
            float hy = std::max(desc.half_extents.y, 0.02f);
            float hz = std::max(desc.half_extents.z, 0.02f);
            float convex_r = std::min({ 0.05f, hx * 0.5f, hy * 0.5f, hz * 0.5f });
            return new JPH::BoxShape(JPH::Vec3(hx, hy, hz), convex_r);
        }
        case SKI_SHAPE_SPHERE: {
            float r = std::max(desc.radius, 0.02f);
            return new JPH::SphereShape(r);
        }
        case SKI_SHAPE_CAPSULE: {
            float r = std::max(desc.radius, 0.02f);
            float half_cyl = std::max((desc.height * 0.5f) - r, 0.01f);
            return new JPH::CapsuleShape(half_cyl, r);
        }
        case SKI_SHAPE_STATIC_MESH:
            return BuildStaticMeshShape(asset, entity_scale);
        default:
            return nullptr;
    }
}

void ReleaseSlotImmediate(SkiPhysicsWorld *w, uint16_t idx) {
    if (!w || idx >= w->slots.size()) return;
    BodySlot &slot = w->slots[idx];
    if (!slot.occupied) return;

    JPH::BodyID jid = slot.jolt_id;
    if (!jid.IsInvalid()) {
        JPH::BodyInterface &bi = w->physics_system.GetBodyInterface();
        if (bi.IsAdded(jid)) {
            bi.RemoveBody(jid);
        }
        bi.DestroyBody(jid);

        {
            std::lock_guard<std::mutex> lock(w->meta_mutex);
            w->jolt_meta_map.erase(jid.GetIndexAndSequenceNumber());
        }

        // Prune any active contact pairs involving the destroyed body
        uint32_t raw_id = jid.GetIndexAndSequenceNumber();
        std::lock_guard<std::mutex> elock(w->event_mutex);
        for (auto it = w->active_pairs.begin(); it != w->active_pairs.end(); ) {
            uint32_t hi = static_cast<uint32_t>(it->first >> 32);
            uint32_t lo = static_cast<uint32_t>(it->first & 0xFFFFFFFFu);
            if (hi == raw_id || lo == raw_id) {
                it = w->active_pairs.erase(it);
            } else {
                ++it;
            }
        }
    }

    uint16_t next_gen = SkiHandleNextGen(slot.generation);
    slot = BodySlot{};
    slot.generation = next_gen;

    w->free_stack.push_back(idx);
    w->active_slot_count--;

    if (static_cast<int>(idx) == w->highest_used_slot) {
        while (w->highest_used_slot >= 0 && !w->slots[w->highest_used_slot].occupied) {
            w->highest_used_slot--;
        }
    }
}

} // namespace

// =============================================================================
// Public Pure C99 API Implementation
// =============================================================================
extern "C" {

SkiPhysicsWorld *SkiPhysicsCreate(SkiPhysicsConfig cfg) {
    AcquireJoltGlobal();

    auto *w = new SkiPhysicsWorld();
    w->max_bodies      = (cfg.max_bodies > 0 && cfg.max_bodies <= 65535) ? cfg.max_bodies : SKI_PHYSICS_MAX_BODIES;
    w->collision_steps = (cfg.collision_steps > 0) ? cfg.collision_steps : 1;

    int hw_threads = static_cast<int>(std::thread::hardware_concurrency());
    int worker_count = cfg.worker_threads;
    if (worker_count <= 0) {
        worker_count = std::clamp(hw_threads - 1, 1, 8);
    }

    // 16 MiB temp allocator handles large enemy swarms and static heightmap raycasts cleanly
    w->temp_allocator = std::make_unique<JPH::TempAllocatorImpl>(16 * 1024 * 1024);
    w->job_system     = std::make_unique<JPH::JobSystemThreadPool>(
        JPH::cMaxPhysicsJobs, JPH::cMaxPhysicsBarriers, worker_count);

    const JPH::uint cMaxBodies             = static_cast<JPH::uint>(w->max_bodies + 8);
    const JPH::uint cNumBodyMutexes        = 0; // Jolt auto-selects optimal mutex stripe count
    const JPH::uint cMaxBodyPairs          = 32768;
    const JPH::uint cMaxContactConstraints = 16384;

    w->physics_system.Init(cMaxBodies, cNumBodyMutexes, cMaxBodyPairs, cMaxContactConstraints,
                           w->bp_layer_interface, w->obj_vs_bp_filter, w->obj_pair_filter);

    w->physics_system.SetGravity(ToJoltVec(cfg.gravity));

    w->contact_listener = std::make_unique<SkiContactListener>(w);
    w->physics_system.SetContactListener(w->contact_listener.get());

    w->slots.resize(static_cast<size_t>(w->max_bodies));
    w->free_stack.reserve(static_cast<size_t>(w->max_bodies));
    for (int i = w->max_bodies - 1; i >= 0; i--) {
        w->slots[static_cast<size_t>(i)].generation = 1;
        w->free_stack.push_back(static_cast<uint16_t>(i));
    }

    TraceLog(LOG_INFO, "SKI PHYSICS: Jolt world created (max_bodies=%d, workers=%d)",
             w->max_bodies, worker_count);
    return w;
}

void SkiPhysicsDestroy(SkiPhysicsWorld *world) {
    if (!world) return;
    SkiPhysicsClearScene(world);
    world->physics_system.SetContactListener(nullptr);
    delete world;
    ReleaseJoltGlobal();
}

void SkiPhysicsSetGravity(SkiPhysicsWorld *world, Vector3 gravity) {
    if (!world) return;
    world->physics_system.SetGravity(ToJoltVec(gravity));
}

Vector3 SkiPhysicsGetGravity(const SkiPhysicsWorld *world) {
    if (!world) return Vector3{ 0.0f, -20.0f, 0.0f };
    return ToRayVec(world->physics_system.GetGravity());
}

void SkiPhysicsSetLayerCollision(SkiPhysicsWorld *world,
                                 SkiPhysicsLayer layer_a,
                                 SkiPhysicsLayer layer_b,
                                 bool can_collide) {
    if (!world) return;
    world->obj_pair_filter.SetPair(layer_a, layer_b, can_collide);
}

bool SkiPhysicsCanLayersCollide(const SkiPhysicsWorld *world,
                                SkiPhysicsLayer layer_a,
                                SkiPhysicsLayer layer_b) {
    if (!world) return false;
    return world->obj_pair_filter.GetPair(layer_a, layer_b);
}

SkiPhysicsLayer SkiPhysicsLayerFromName(const char *name) {
    if (!name || name[0] == '\0') return SKI_LAYER_DEFAULT;
    if (StrEqIgnoreCase(name, "terrain"))    return SKI_LAYER_TERRAIN;
    if (StrEqIgnoreCase(name, "player"))     return SKI_LAYER_PLAYER;
    if (StrEqIgnoreCase(name, "enemy"))      return SKI_LAYER_ENEMY;
    if (StrEqIgnoreCase(name, "projectile")) return SKI_LAYER_PROJECTILE;
    if (StrEqIgnoreCase(name, "pickup"))     return SKI_LAYER_PICKUP;
    if (StrEqIgnoreCase(name, "prop"))       return SKI_LAYER_PROP;
    if (StrEqIgnoreCase(name, "trigger"))    return SKI_LAYER_TRIGGER;
    return SKI_LAYER_DEFAULT;
}

const char *SkiPhysicsLayerToName(SkiPhysicsLayer layer) {
    switch (layer) {
        case SKI_LAYER_DEFAULT:    return "default";
        case SKI_LAYER_TERRAIN:    return "terrain";
        case SKI_LAYER_PLAYER:     return "player";
        case SKI_LAYER_ENEMY:      return "enemy";
        case SKI_LAYER_PROJECTILE: return "projectile";
        case SKI_LAYER_PICKUP:     return "pickup";
        case SKI_LAYER_PROP:       return "prop";
        case SKI_LAYER_TRIGGER:    return "trigger";
        default:                   return "unknown";
    }
}

bool SkiPhysicsSyncTerrain(SkiPhysicsWorld *world, const SkiTerrain *terrain) {
    if (!world) return false;
    SkiPhysicsClearTerrain(world);
    if (!terrain || !terrain->loaded) return true;

    JPH::RefConst<JPH::Shape> shape;
    JPH::RVec3 pos = JPH::RVec3::sZero();

    if (terrain->type == SKI_TERRAIN_FLAT) {
        float hx = std::max(terrain->size.x * 0.5f, 0.5f);
        float hz = std::max(terrain->size.z * 0.5f, 0.5f);
        float half_thickness = 0.5f;
        shape = new JPH::BoxShape(JPH::Vec3(hx, half_thickness, hz));
        pos   = JPH::RVec3(0.0, static_cast<JPH::Real>(terrain->base_y - half_thickness), 0.0);
    } else if (terrain->type == SKI_TERRAIN_HEIGHTMAP &&
               terrain->heights && terrain->grid_w >= 2 && terrain->grid_h >= 2) {
        int gw = terrain->grid_w;
        int gh = terrain->grid_h;
        float halfX = terrain->size.x * 0.5f;
        float halfZ = terrain->size.z * 0.5f;
        float cellX = terrain->size.x / static_cast<float>(gw - 1);
        float cellZ = terrain->size.z / static_cast<float>(gh - 1);

        JPH::TriangleList triangles;
        triangles.reserve(static_cast<size_t>((gw - 1) * (gh - 1) * 2));

        auto vertAt = [&](int ix, int iz) -> JPH::Float3 {
            float vx = -halfX + static_cast<float>(ix) * cellX;
            float vz = -halfZ + static_cast<float>(iz) * cellZ;
            float vy = terrain->heights[iz * gw + ix];
            return JPH::Float3(vx, vy, vz);
        };

        for (int iz = 0; iz < gh - 1; iz++) {
            for (int ix = 0; ix < gw - 1; ix++) {
                JPH::Float3 v00 = vertAt(ix,     iz);
                JPH::Float3 v10 = vertAt(ix + 1, iz);
                JPH::Float3 v01 = vertAt(ix,     iz + 1);
                JPH::Float3 v11 = vertAt(ix + 1, iz + 1);

                // Matches SkiTerrain's CCW winding and barycentric diagonal
                triangles.emplace_back(v00, v01, v10);
                triangles.emplace_back(v10, v01, v11);
            }
        }

        JPH::MeshShapeSettings settings(triangles);
        JPH::ShapeSettings::ShapeResult res = settings.Create();
        if (res.HasError()) {
            TraceLog(LOG_ERROR, "SKI PHYSICS: Terrain heightmap mesh build failed: %s", res.GetError().c_str());
            return false;
        }
        shape = res.Get();
    } else {
        return false;
    }

    JPH::BodyCreationSettings bcs(shape, pos, JPH::Quat::sIdentity(),
                                  JPH::EMotionType::Static,
                                  static_cast<JPH::ObjectLayer>(SKI_LAYER_TERRAIN));
    bcs.mFriction    = 0.8f;
    bcs.mRestitution = 0.0f;

    JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();
    JPH::BodyID bid = bi.CreateAndAddBody(bcs, JPH::EActivation::DontActivate);
    if (bid.IsInvalid()) {
        TraceLog(LOG_ERROR, "SKI PHYSICS: Failed to add terrain body");
        return false;
    }

    world->terrain_body_id  = bid;
    world->has_terrain_body = true;

    {
        std::lock_guard<std::mutex> lock(world->meta_mutex);
        JoltBodyMeta meta{};
        meta.ski_body_id = SKI_INVALID_BODY;
        meta.entity_id   = SKI_INVALID_ENTITY;
        meta.layer       = SKI_LAYER_TERRAIN;
        meta.is_trigger  = false;
        meta.is_terrain  = true;
        world->jolt_meta_map[bid.GetIndexAndSequenceNumber()] = meta;
    }

    world->physics_system.OptimizeBroadPhase();
    return true;
}

void SkiPhysicsClearTerrain(SkiPhysicsWorld *world) {
    if (!world || !world->has_terrain_body) return;

    JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();
    if (!world->terrain_body_id.IsInvalid()) {
        if (bi.IsAdded(world->terrain_body_id)) {
            bi.RemoveBody(world->terrain_body_id);
        }
        bi.DestroyBody(world->terrain_body_id);

        std::lock_guard<std::mutex> lock(world->meta_mutex);
        world->jolt_meta_map.erase(world->terrain_body_id.GetIndexAndSequenceNumber());
    }

    world->terrain_body_id  = JPH::BodyID();
    world->has_terrain_body = false;
}

void SkiPhysicsClearScene(void *world_ptr) {
    auto *world = static_cast<SkiPhysicsWorld *>(world_ptr);
    if (!world) return;

    for (int i = 0; i <= world->highest_used_slot; i++) {
        if (world->slots[static_cast<size_t>(i)].occupied) {
            ReleaseSlotImmediate(world, static_cast<uint16_t>(i));
        }
    }

    SkiPhysicsClearTerrain(world);

    {
        std::lock_guard<std::mutex> lock(world->event_mutex);
        world->active_pairs.clear();
        world->event_count    = 0;
        world->dropped_events = 0;
    }
}

void SkiPhysicsOnEntityDestroyed(SkiEntityId entity_id, SkiBodyId body_id, void *world_ptr) {
    (void)entity_id;
    auto *world = static_cast<SkiPhysicsWorld *>(world_ptr);
    if (!world || !SKI_HANDLE_VALID(body_id)) return;
    SkiPhysicsDestroyBody(world, body_id);
}

SkiBodyId SkiPhysicsAttachBody(SkiPhysicsWorld *world,
                               SkiEntityPool *entities,
                               const SkiAssetCache *assets,
                               SkiEntityId entity_id,
                               SkiBodyDesc desc) {
    if (!world || !entities) return SKI_INVALID_BODY;

    SkiEntity *ent = SkiEntitiesGet(entities, entity_id);
    if (!ent) {
        TraceLog(LOG_WARNING, "SKI PHYSICS: Cannot attach body to invalid entity");
        return SKI_INVALID_BODY;
    }

    // Replace existing body if entity already had one
    if (SKI_HANDLE_VALID(ent->body_id)) {
        SkiPhysicsDestroyBody(world, ent->body_id);
        ent->body_id = SKI_INVALID_BODY;
    }

    if (world->free_stack.empty()) {
        TraceLog(LOG_ERROR, "SKI PHYSICS: Body pool full (%d max)", world->max_bodies);
        return SKI_INVALID_BODY;
    }

    if (!IsValidLayer(desc.layer)) {
        desc.layer = SKI_LAYER_DEFAULT;
    }

    // Static triangle meshes must be immovable static bodies
    if (desc.shape == SKI_SHAPE_STATIC_MESH) {
        desc.motion     = SKI_BODY_STATIC;
        desc.is_trigger = false;
    }

    bool is_trigger = (desc.motion == SKI_BODY_TRIGGER) || desc.is_trigger;
    JPH::EMotionType jolt_motion = JPH::EMotionType::Static;
    if (desc.motion == SKI_BODY_DYNAMIC) {
        jolt_motion = JPH::EMotionType::Dynamic;
    } else if (desc.motion == SKI_BODY_KINEMATIC || desc.motion == SKI_BODY_TRIGGER) {
        jolt_motion = JPH::EMotionType::Kinematic;
    }

    const SkiModelAsset *model_asset = assets ? SkiAssetsGetModelConst(assets, ent->model_id) : nullptr;
    JPH::RefConst<JPH::Shape> shape = BuildBodyShape(desc, model_asset, ent->scale);
    if (!shape) {
        TraceLog(LOG_WARNING, "SKI PHYSICS: Failed to build shape %d for entity", static_cast<int>(desc.shape));
        return SKI_INVALID_BODY;
    }

    Vector3 world_pos = AddVec3(ent->position, desc.offset);
    JPH::Quat world_rot = desc.lock_rotation ? JPH::Quat::sIdentity() : EulerDegToJoltQuat(ent->rotation);

    JPH::BodyCreationSettings bcs(shape, ToJoltRVec(world_pos), world_rot,
                                  jolt_motion, static_cast<JPH::ObjectLayer>(desc.layer));
    bcs.mIsSensor       = is_trigger;
    bcs.mFriction       = std::clamp(desc.friction, 0.0f, 1.0f);
    bcs.mRestitution    = std::clamp(desc.restitution, 0.0f, 1.0f);
    bcs.mLinearDamping  = std::max(desc.linear_damping, 0.0f);
    bcs.mAngularDamping = std::max(desc.angular_damping, 0.0f);
    bcs.mGravityFactor  = desc.gravity_factor;
    bcs.mAllowSleeping  = desc.allow_sleeping;
    bool use_ccd = desc.ccd && (jolt_motion == JPH::EMotionType::Dynamic);
    bcs.mMotionQuality = use_ccd ? JPH::EMotionQuality::LinearCast
                                 : JPH::EMotionQuality::Discrete;

    // Enables kinematic bodies & triggers to detect other kinematic bodies and static meshes
    if (jolt_motion == JPH::EMotionType::Kinematic || is_trigger) {
        bcs.mCollideKinematicVsNonDynamic = true;
    }

    if (desc.lock_rotation && jolt_motion == JPH::EMotionType::Dynamic) {
        bcs.mAllowedDOFs = JPH::EAllowedDOFs::TranslationX |
                           JPH::EAllowedDOFs::TranslationY |
                           JPH::EAllowedDOFs::TranslationZ;
    }

    if (jolt_motion == JPH::EMotionType::Dynamic && desc.mass > 0.0f) {
        bcs.mOverrideMassProperties = JPH::EOverrideMassProperties::CalculateInertia;
        bcs.mMassPropertiesOverride.mMass = desc.mass;
    }

    JPH::EActivation activation = (jolt_motion == JPH::EMotionType::Static)
        ? JPH::EActivation::DontActivate
        : JPH::EActivation::Activate;

    JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();
    JPH::BodyID jid = bi.CreateAndAddBody(bcs, activation);
    if (jid.IsInvalid()) {
        TraceLog(LOG_ERROR, "SKI PHYSICS: Jolt CreateAndAddBody failed");
        return SKI_INVALID_BODY;
    }

    uint16_t idx = world->free_stack.back();
    world->free_stack.pop_back();

    BodySlot &slot = world->slots[idx];
    uint16_t gen = slot.generation;
    slot = BodySlot{};
    slot.occupied               = true;
    slot.generation             = gen;
    slot.jolt_id                = jid;
    slot.entity_id              = entity_id;
    slot.shape                  = desc.shape;
    slot.motion                 = desc.motion;
    slot.layer                  = desc.layer;
    slot.offset                 = desc.offset;
    slot.half_extents           = desc.half_extents;
    slot.radius                 = desc.radius;
    slot.height                 = desc.height;
    slot.is_trigger             = is_trigger;
    slot.lock_rotation          = desc.lock_rotation;
    slot.ccd                    = use_ccd;
    slot.last_synced_entity_pos = ent->position;
    slot.last_synced_entity_rot = ent->rotation;

    world->active_slot_count++;
    if (static_cast<int>(idx) > world->highest_used_slot) {
        world->highest_used_slot = static_cast<int>(idx);
    }

    SkiBodyId body_id{ SkiHandlePack(idx, gen) };
    ent->body_id = body_id;

    {
        std::lock_guard<std::mutex> lock(world->meta_mutex);
        JoltBodyMeta meta{};
        meta.ski_body_id = body_id;
        meta.entity_id   = entity_id;
        meta.layer       = desc.layer;
        meta.is_trigger  = is_trigger;
        meta.is_terrain  = false;
        world->jolt_meta_map[jid.GetIndexAndSequenceNumber()] = meta;
    }

    return body_id;
}

bool SkiPhysicsDetachBody(SkiPhysicsWorld *world, SkiEntityPool *entities, SkiEntityId entity_id) {
    if (!world || !entities) return false;
    SkiEntity *ent = SkiEntitiesGet(entities, entity_id);
    if (!ent || !SKI_HANDLE_VALID(ent->body_id)) return false;

    SkiBodyId bid = ent->body_id;
    ent->body_id = SKI_INVALID_BODY;
    return SkiPhysicsDestroyBody(world, bid);
}

bool SkiPhysicsDestroyBody(SkiPhysicsWorld *world, SkiBodyId body_id) {
    BodySlot *slot = LookupSlot(world, body_id);
    if (!slot) return false;
    ReleaseSlotImmediate(world, SkiHandleIndex(body_id.raw));
    return true;
}

bool SkiPhysicsIsBodyValid(const SkiPhysicsWorld *world, SkiBodyId body_id) {
    return LookupSlotConst(world, body_id) != nullptr;
}

bool SkiPhysicsSetPosition(SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 pos, bool activate) {
    BodySlot *slot = LookupSlot(world, body_id);
    if (!slot) return false;

    JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();
    bi.SetPosition(slot->jolt_id, ToJoltRVec(AddVec3(pos, slot->offset)),
                   activate ? JPH::EActivation::Activate : JPH::EActivation::DontActivate);
    slot->last_synced_entity_pos = pos;
    return true;
}

bool SkiPhysicsGetPosition(const SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 *out_pos) {
    const BodySlot *slot = LookupSlotConst(world, body_id);
    if (!slot || !out_pos) return false;

    const JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();
    Vector3 body_pos = ToRayVecFromR(bi.GetPosition(slot->jolt_id));
    *out_pos = SubVec3(body_pos, slot->offset);
    return true;
}

bool SkiPhysicsSetRotation(SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 euler_deg, bool activate) {
    BodySlot *slot = LookupSlot(world, body_id);
    if (!slot) return false;

    JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();
    JPH::Quat q = slot->lock_rotation ? JPH::Quat::sIdentity() : EulerDegToJoltQuat(euler_deg);
    bi.SetRotation(slot->jolt_id, q, activate ? JPH::EActivation::Activate : JPH::EActivation::DontActivate);
    slot->last_synced_entity_rot = euler_deg;
    return true;
}

bool SkiPhysicsSetLinearVelocity(SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 vel) {
    BodySlot *slot = LookupSlot(world, body_id);
    if (!slot || slot->motion == SKI_BODY_STATIC) return false;

    JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();
    bi.SetLinearVelocity(slot->jolt_id, ToJoltVec(vel));
    if (vel.x * vel.x + vel.y * vel.y + vel.z * vel.z > 1e-6f) {
        bi.ActivateBody(slot->jolt_id);
    }
    return true;
}

bool SkiPhysicsGetLinearVelocity(const SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 *out_vel) {
    const BodySlot *slot = LookupSlotConst(world, body_id);
    if (!slot || !out_vel) return false;

    const JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();
    *out_vel = ToRayVec(bi.GetLinearVelocity(slot->jolt_id));
    return true;
}

bool SkiPhysicsSetAngularVelocity(SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 ang_vel) {
    BodySlot *slot = LookupSlot(world, body_id);
    if (!slot || slot->motion == SKI_BODY_STATIC) return false;

    JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();
    bi.SetAngularVelocity(slot->jolt_id, ToJoltVec(ang_vel));
    return true;
}

bool SkiPhysicsApplyImpulse(SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 impulse) {
    BodySlot *slot = LookupSlot(world, body_id);
    if (!slot || slot->motion != SKI_BODY_DYNAMIC) return false;

    JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();
    bi.AddImpulse(slot->jolt_id, ToJoltVec(impulse));
    return true;
}

bool SkiPhysicsApplyForce(SkiPhysicsWorld *world, SkiBodyId body_id, Vector3 force) {
    BodySlot *slot = LookupSlot(world, body_id);
    if (!slot || slot->motion != SKI_BODY_DYNAMIC) return false;

    JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();
    bi.AddForce(slot->jolt_id, ToJoltVec(force));
    return true;
}

bool SkiPhysicsSetLayer(SkiPhysicsWorld *world, SkiBodyId body_id, SkiPhysicsLayer layer) {
    BodySlot *slot = LookupSlot(world, body_id);
    if (!slot || !IsValidLayer(layer)) return false;

    slot->layer = layer;
    world->physics_system.GetBodyInterface().SetObjectLayer(
        slot->jolt_id, static_cast<JPH::ObjectLayer>(layer));

    std::lock_guard<std::mutex> lock(world->meta_mutex);
    auto it = world->jolt_meta_map.find(slot->jolt_id.GetIndexAndSequenceNumber());
    if (it != world->jolt_meta_map.end()) {
        it->second.layer = layer;
    }
    return true;
}

bool SkiPhysicsSetGravityFactor(SkiPhysicsWorld *world, SkiBodyId body_id, float factor) {
    BodySlot *slot = LookupSlot(world, body_id);
    if (!slot || slot->motion != SKI_BODY_DYNAMIC) return false;

    world->physics_system.GetBodyInterface().SetGravityFactor(slot->jolt_id, factor);
    return true;
}

bool SkiPhysicsSetCCD(SkiPhysicsWorld *world, SkiBodyId body_id, bool enabled) {
    BodySlot *slot = LookupSlot(world, body_id);
    if (!slot || slot->motion != SKI_BODY_DYNAMIC) return false;

    world->physics_system.GetBodyInterface().SetMotionQuality(
        slot->jolt_id,
        enabled ? JPH::EMotionQuality::LinearCast : JPH::EMotionQuality::Discrete);
    slot->ccd = enabled;
    return true;
}

bool SkiPhysicsGetCCD(const SkiPhysicsWorld *world, SkiBodyId body_id) {
    const BodySlot *slot = LookupSlotConst(world, body_id);
    return slot ? slot->ccd : false;
}

void SkiPhysicsStep(SkiPhysicsWorld *world, SkiEntityPool *entities, float fixed_dt) {
    if (!world || fixed_dt <= 0.0f) return;

    auto t_start = std::chrono::steady_clock::now();
    JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();

    // 1. Pre-step: push any script-driven entity transform edits into Jolt
    if (entities) {
        for (int i = 0; i <= world->highest_used_slot; i++) {
            BodySlot &slot = world->slots[static_cast<size_t>(i)];
            if (!slot.occupied) continue;

            const SkiEntity *ent = SkiEntitiesGetConst(entities, slot.entity_id);
            if (!ent) continue;

            bool pos_changed = DistSqrVec3(ent->position, slot.last_synced_entity_pos) > 1e-8f;
            bool rot_changed = !slot.lock_rotation &&
                               (DistSqrVec3(ent->rotation, slot.last_synced_entity_rot) > 1e-6f);

            if (pos_changed || rot_changed) {
                JPH::RVec3 target_pos = ToJoltRVec(AddVec3(ent->position, slot.offset));
                JPH::Quat target_rot  = slot.lock_rotation
                    ? JPH::Quat::sIdentity()
                    : EulerDegToJoltQuat(ent->rotation);

                if (slot.motion == SKI_BODY_KINEMATIC || slot.motion == SKI_BODY_TRIGGER) {
                    // Use SetPositionAndRotation for instant teleports so triggers sweep cleanly
                    bi.SetPositionAndRotation(slot.jolt_id, target_pos, target_rot, JPH::EActivation::Activate);
                } else {
                    bi.SetPositionAndRotation(slot.jolt_id, target_pos, target_rot,
                                              (slot.motion == SKI_BODY_STATIC)
                                                  ? JPH::EActivation::DontActivate
                                                  : JPH::EActivation::Activate);
                }

                slot.last_synced_entity_pos = ent->position;
                slot.last_synced_entity_rot = ent->rotation;
            }
        }
    }

    // 2. Step Jolt simulation (fires ContactListener on worker threads)
    world->physics_system.Update(fixed_dt, world->collision_steps,
                                 world->temp_allocator.get(), world->job_system.get());

    // 3. Post-step: pull simulated Jolt transforms back into SkiEntityPool
    if (entities) {
        for (int i = 0; i <= world->highest_used_slot; i++) {
            BodySlot &slot = world->slots[static_cast<size_t>(i)];
            if (!slot.occupied || slot.motion == SKI_BODY_STATIC) continue;

            SkiEntity *ent = SkiEntitiesGet(entities, slot.entity_id);
            if (!ent) continue;

            JPH::RVec3 jpos;
            JPH::Quat jrot;
            bi.GetPositionAndRotation(slot.jolt_id, jpos, jrot);

            ent->position = SubVec3(ToRayVecFromR(jpos), slot.offset);
            slot.last_synced_entity_pos = ent->position;

            if (!slot.lock_rotation) {
                ent->rotation = JoltQuatToEulerDeg(jrot);
                slot.last_synced_entity_rot = ent->rotation;
            }
        }
    }

    auto t_end = std::chrono::steady_clock::now();
    world->last_step_ms = std::chrono::duration<float, std::milli>(t_end - t_start).count();
}

const SkiPhysicsEvent *SkiPhysicsGetEvents(const SkiPhysicsWorld *world, int *out_count) {
    if (out_count) *out_count = 0;
    if (!world) return nullptr;
    if (out_count) *out_count = world->event_count;
    return world->events;
}

void SkiPhysicsClearEvents(SkiPhysicsWorld *world) {
    if (!world) return;
    std::lock_guard<std::mutex> lock(world->event_mutex);
    world->event_count    = 0;
    world->dropped_events = 0;
}

bool SkiPhysicsRaycast(const SkiPhysicsWorld *world,
                       Vector3 origin, Vector3 direction, float max_dist,
                       uint32_t layer_mask, SkiEntityId ignore_entity,
                       SkiRaycastHit *out_hit) {
    if (out_hit) {
        std::memset(out_hit, 0, sizeof(*out_hit));
        out_hit->entity_id = SKI_INVALID_ENTITY;
        out_hit->body_id   = SKI_INVALID_BODY;
    }
    if (!world || max_dist <= 0.0f) return false;

    float len_sq = direction.x * direction.x + direction.y * direction.y + direction.z * direction.z;
    if (len_sq < 1e-8f) return false;
    float inv_len = 1.0f / std::sqrt(len_sq);
    JPH::Vec3 dir_norm(direction.x * inv_len, direction.y * inv_len, direction.z * inv_len);

    JPH::RRayCast ray(ToJoltRVec(origin), dir_norm * max_dist);
    JPH::RayCastSettings settings;
    settings.mTreatConvexAsSolid = true;

    SkiMaskBroadPhaseFilter bp_filter(layer_mask);
    SkiMaskObjectLayerFilter obj_filter(layer_mask);
    SkiIgnoreBodyFilter body_filter(FindJoltBodyForEntity(world, ignore_entity));

    JPH::ClosestHitCollisionCollector<JPH::CastRayCollector> collector;
    world->physics_system.GetNarrowPhaseQuery().CastRay(
        ray, settings, collector, bp_filter, obj_filter, body_filter);

    if (!collector.HadHit()) return false;

    const JPH::RayCastResult &hit = collector.mHit;
    JPH::RVec3 hit_pos = ray.GetPointOnRay(hit.mFraction);

    JPH::Vec3 hit_normal = JPH::Vec3::sAxisY();
    {
        JPH::BodyLockRead lock(world->physics_system.GetBodyLockInterface(), hit.mBodyID);
        if (lock.Succeeded()) {
            hit_normal = lock.GetBody().GetWorldSpaceSurfaceNormal(hit.mSubShapeID2, hit_pos);
        }
    }

    JoltBodyMeta meta{};
    LookupMeta(world, hit.mBodyID, meta);

    if (out_hit) {
        out_hit->hit         = true;
        out_hit->entity_id   = meta.entity_id;
        out_hit->body_id     = meta.ski_body_id;
        out_hit->layer       = meta.layer;
        out_hit->hit_terrain = meta.is_terrain;
        out_hit->distance    = hit.mFraction * max_dist;
        out_hit->point       = ToRayVecFromR(hit_pos);
        out_hit->normal      = ToRayVec(hit_normal);
    }
    return true;
}

int SkiPhysicsOverlapSphere(const SkiPhysicsWorld *world,
                            Vector3 center, float radius,
                            uint32_t layer_mask, SkiEntityId ignore_entity,
                            SkiEntityId *out_entities, int max_results) {
    if (!world || radius <= 0.0f || !out_entities || max_results <= 0) return 0;

    JPH::RefConst<JPH::Shape> sphere = new JPH::SphereShape(std::max(radius, 0.02f));
    JPH::CollideShapeSettings settings;
    JPH::AllHitCollisionCollector<JPH::CollideShapeCollector> collector;

    SkiMaskBroadPhaseFilter bp_filter(layer_mask);
    SkiMaskObjectLayerFilter obj_filter(layer_mask);
    SkiIgnoreBodyFilter body_filter(FindJoltBodyForEntity(world, ignore_entity));

    world->physics_system.GetNarrowPhaseQuery().CollideShape(
        sphere.GetPtr(),
        JPH::Vec3::sReplicate(1.0f),
        JPH::RMat44::sTranslation(ToJoltRVec(center)),
        settings,
        JPH::RVec3::sZero(),
        collector,
        bp_filter,
        obj_filter,
        body_filter);

    int written = 0;
    for (const JPH::CollideShapeResult &hit : collector.mHits) {
        if (written >= max_results) break;

        JoltBodyMeta meta{};
        if (!LookupMeta(world, hit.mBodyID2, meta)) continue;
        if (!SKI_HANDLE_VALID(meta.entity_id)) continue;

        bool duplicate = false;
        for (int k = 0; k < written; k++) {
            if (SKI_HANDLE_EQ(out_entities[k], meta.entity_id)) {
                duplicate = true;
                break;
            }
        }
        if (!duplicate) {
            out_entities[written++] = meta.entity_id;
        }
    }

    return written;
}

int SkiPhysicsGetDebugBodies(const SkiPhysicsWorld *world,
                             SkiPhysicsDebugBody *out_buf, int max_count) {
    if (!world || !out_buf || max_count <= 0) return 0;

    const JPH::BodyInterface &bi = world->physics_system.GetBodyInterface();
    int written = 0;

    for (int i = 0; i <= world->highest_used_slot && written < max_count; i++) {
        const BodySlot &s = world->slots[static_cast<size_t>(i)];
        if (!s.occupied) continue;

        JPH::RVec3 pos;
        JPH::Quat rot;
        bi.GetPositionAndRotation(s.jolt_id, pos, rot);

        SkiPhysicsDebugBody &dst = out_buf[written++];
        dst.body_id      = SkiBodyId{ SkiHandlePack(static_cast<uint16_t>(i), s.generation) };
        dst.entity_id    = s.entity_id;
        dst.shape        = s.shape;
        dst.motion       = s.motion;
        dst.layer        = s.layer;
        dst.is_trigger   = s.is_trigger;
        dst.is_active    = bi.IsActive(s.jolt_id);
        dst.position     = ToRayVecFromR(pos);
        dst.rotation     = ToRayQuat(rot);
        dst.half_extents = s.half_extents;
        dst.radius       = s.radius;
        dst.height       = s.height;
    }

    return written;
}

SkiPhysicsStats SkiPhysicsGetStats(const SkiPhysicsWorld *world) {
    SkiPhysicsStats st{};
    if (!world) return st;

    st.total_bodies     = world->active_slot_count + (world->has_terrain_body ? 1 : 0);
    st.active_bodies    = static_cast<int>(world->physics_system.GetNumActiveBodies(JPH::EBodyType::RigidBody));
    st.event_count      = world->event_count;
    st.dropped_events   = world->dropped_events;
    st.has_terrain_body = world->has_terrain_body;
    st.last_step_ms     = world->last_step_ms;
    return st;
}

} // extern "C"